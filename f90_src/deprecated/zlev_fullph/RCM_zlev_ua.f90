program read_wrfout
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use vert_interp_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nz = 20
nzt = nz + 1
nlon_u=nlon+1
nlat_v=nlat+1
nhours = 24

! Determine starting hour offset
ish = 0
if (yeari /= iniyear) then
    nyr = yeari - iniyear
    loop_iniyear = iniyear
    do iyl = 1, nyr, 1
        if ((mod(loop_iniyear, 4) == 0 .and. mod(loop_iniyear, 100) /= 0) .or. mod(loop_iniyear, 400) == 0) then
            yhours = 366 * nhours
        else
            yhours = 365 * nhours
        endif
        ish = ish + yhours
        loop_iniyear = loop_iniyear + 1
    enddo
endif

! Initial padding for start dates
amonthi = pad_int(imonth, 2)
adayi = pad_int(iday, 2)
ahouri = pad_int(ihour, 2)
if (ihour > 0) ish = ish + ihour - 1

! --- Main Processing Loops ---
allocate(outvar(nlon, nlat))
allocate(zhgt(nlon, nlat, nz), hgt(nlon, nlat))
allocate(cosalp(nlon,nlat), sinalp(nlon,nlat))
allocate(u(nlon,nlat,nz), v(nlon,nlat,nz))

it = 0
do year = yeari, yearf,1

  write(ayear, '(i4)') year
  issh = 0

  ! Compute time length and allocate time sensitive variables
  if ((mod(year, 4) == 0 .and. mod(year, 100) /= 0) .or. mod(year, 400) == 0) then
      days = days2
      mydays = 366
  else
      days = days1
      mydays = 365
  endif
  ntime = mydays * nhours

  if (ihour > 0) then
    nhours=nhours-ihour+1
    ntime = ntime - ihour + 1
  endif

  allocate(ttime(ntime))
  allocate(bdtime(2, ntime))
  allocate(outvar_h(nlon, nlat, ntime))

  ! Loop over months
  do month = imonth, nmonths

    ndays = days(month)
    amonth = pad_int(month, 2)

    ! Loop over days
    do day = 1, ndays
      aday = pad_int(day, 2)

      ! Loop over hours
      loop_h: do hour = ihour, nhours-1,1

        ahour = pad_int(hour, 2)

        filename = trim(dir_in)//trim(wrfile)//'_d0'//trim(dom)//'_'//ayear//'-'//amonth//'-'//aday//'_'//ahour//'_00_00'
        infile = trim(filename)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        ! Read Terrain Height once
        if (it == 0) then
            it = it + 1
!
          status=nf90_inq_varid(ncid,'COSALPHA',varid)
          call ncerror(status,'getting var id COSALPHA in '//trim(infile))

          status=nf90_get_var(ncid,varid,cosalp,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
          call ncerror(status,'reading COSALPHA from '//trim(infile))
!
          status=nf90_inq_varid(ncid,'SINALPHA',varid)
          call ncerror(status,'getting var id SINALPHA in '//trim(infile))

          status=nf90_get_var(ncid,varid,sinalp,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
          call ncerror(status,'reading SINALPHA from '//trim(infile))

            status = nf90_inq_varid(ncid, 'HGT', varid)
            call ncerror(status,'getting var id HGT in '//trim(infile))

            status = nf90_get_var(ncid, varid, hgt, (/xoffset, yoffset/), (/nlon, nlat/),(/1,1/))
            call ncerror(status,'reading HGT from '//trim(infile))
        endif

        ! Read Geopotential for Height Calculation

        allocate(ph(nlon, nlat, nzt), phb(nlon, nlat, nzt), phi(nlon, nlat, nzt))

        status = nf90_inq_varid(ncid, 'PH', varid)
        call ncerror(status,'getting var id PH in '//trim(infile))

        status = nf90_get_var(ncid, varid, ph, (/xoffset, yoffset, 1/), (/nlon, nlat, nzt/))
        call ncerror(status,'reading PH from '//trim(infile))

        status = nf90_inq_varid(ncid, 'PHB', varid)
        call ncerror(status,'getting var id PHB in '//trim(infile))

        status = nf90_get_var(ncid, varid, phb, (/xoffset, yoffset, 1/), (/nlon, nlat, nzt/))
        call ncerror(status,'reading PHB from '//trim(infile))

        phi = (ph + phb) / g

        ! Calculate height above the surface

        do iz = 1, nz
            zhgt(:, :, iz) = ((phi(:, :, iz) + phi(:, :, iz+1)) / 2.) - hgt(:, :)
        enddo
        deallocate(ph, phb, phi)

        ! levels bracketing heightl at every point (map), and the levels the interpolation
        ! needs: zlev_k1..zlev_k2, the only levels of U and V that are read
        call zlev_map(zhgt, heightl)

        ! Read wrf var

        allocate(ua(nlon_u,nlat,nz), va(nlon,nlat_v,nz))
        !
        status=nf90_inq_varid(ncid,'U',varid)
        call ncerror(status,'getting var id U in '//trim(infile))

        status=nf90_get_var(ncid,varid,ua(:,:,zlev_k1:zlev_k2),(/xoffset,yoffset,zlev_k1/),(/nlon_u,nlat,zlev_nk/),(/1,1,1/))
        call ncerror(status,'reading U from '//trim(infile))

        status=nf90_inq_varid(ncid,'V',varid)
        call ncerror(status,'getting var id V in '//trim(infile))

        status=nf90_get_var(ncid,varid,va(:,:,zlev_k1:zlev_k2),(/xoffset,yoffset,zlev_k1/),(/nlon,nlat_v,zlev_nk/),(/1,1,1/))
        call ncerror(status,'reading V from '//trim(infile))
!
        status = nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
! Compute variable
!
        do ix=1,nlon
          do iy=1,nlat
            u(ix,iy,zlev_k1:zlev_k2)=(ua(ix,iy,zlev_k1:zlev_k2)+ua(ix+1,iy,zlev_k1:zlev_k2))/2.0
            v(ix,iy,zlev_k1:zlev_k2)=(va(ix,iy,zlev_k1:zlev_k2)+va(ix,iy+1,zlev_k1:zlev_k2))/2.0
          enddo
        enddo
!
        deallocate(ua, va)

        ! Interpolate to specific height 'heightl'

        call calc_zlev_uv

        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 1
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        outvar_h(:, :, issh) = outvar(:, :)

      enddo loop_h    ! end hour
!
      ihour=0
      nhours=24
!
    enddo             ! end day
  enddo               ! end month

  ! Write annual output using shared subroutine
  write(ayearf, '(i4)') year
  write(ayeari, '(i4)') year

  call write_output

  imonth = 1
enddo

contains
!
!----------------------------------------------------------------------------------------------------
!
subroutine calc_zlev_uv
use datvar_s        
!
real :: alphau,alphav,u1,u2,v1,v2,u_int,v_int,logz1,logz2,norm_z
!real, parameter :: min_val = 1.0e-7, huge_val = 1.0e20
!
outvar=huge_val
!
do isy=1,nlat
  do isx=1,nlon
    iz = zlev_k(isx, isy)      ! zlev_map: zhgt(iz) < heightl <= zhgt(iz+1); 0 = missing
    if (iz > 0) then
!
!       Ensure no zero or negative values for logs
!
        u1=max(abs(u(isx,isy,iz)),min_val)
        u2=max(abs(u(isx,isy,iz+1)),min_val)
        v1=max(abs(v(isx,isy,iz)),min_val)
        v2=max(abs(v(isx,isy,iz+1)),min_val)
!
!       Pre-calculate vertical logs for code speed
!
        logz1=log(zhgt(isx,isy,iz))
        logz2=log(zhgt(isx,isy,iz+1))
        norm_z=heightl/zhgt(isx,isy,iz)
!
!       Calculate exponent
!
        alphau=(log(u2)-log(u1))/(logz2-logz1)
        alphav=(log(v2)-log(v1))/(logz2-logz1)
!
!       Calculate u and v in the model frame
!
        u_int=sign(u1,u(isx,isy,iz))*(norm_z)**alphau
        v_int=sign(v1,v(isx,isy,iz))*(norm_z)**alphav
!
!       Rotate to Earth related frame
!
        outvar(isx,isy)=u_int*cosalp(isx,isy)-v_int*sinalp(isx,isy)
!        outvar(isx,isy)=v_int*cosalp(isx,isy)+u_int*sinalp(isx,isy)

    endif
!
  enddo
enddo
!
end subroutine calc_zlev_uv
!
!----------------------------------------------------------------------------------------------------
!
subroutine write_output
! Logic to prepare filenames and call NetCDF writer
use datvar_s
use shared_io_subs
use netcdf

amonthf = pad_int(month-1, 2)
adayf = pad_int(day-1, 2)
ahourf = pad_int(hour-1, 2)

freq='1hr'
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_label(ttime(1),ttime(ntime)))//'.nc'
fnameout=trim(adjustl(outfile))

if (factor /= 0.) outvar_h = outvar_h * factor

call date_and_time(date,times,zone,values)
!
!Values    1    2    3      4       5     6      7       8
!Meaning Year Month Day Time_zone  Hour Minute Second  Millisecond
!                       offset(min)
!
write(yyyy,'(i4)')values(1)
mm = pad_int(values(2), 2)
dd = pad_int(values(3), 2)
hh = pad_int(values(5), 2)
mn = pad_int(values(6), 2)
ss = pad_int(values(7), 2)

cdate=yyyy//'-'//mm//'-'//dd//'-T'//hh//':'//mn//':'//ss//'Z'
creationdate=cdate(1:len_trim(cdate))
!
! Call the shared NetCDF writer from shared_io_subs
!
call write_netcdf_rtime_3d(outvar_h, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h)

end subroutine write_output


end program read_wrfout
